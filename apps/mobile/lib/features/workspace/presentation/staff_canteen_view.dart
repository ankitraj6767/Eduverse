part of 'workspace_screen.dart';

class _CanteenWorkspaceEntry extends StatefulWidget {
  const _CanteenWorkspaceEntry({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_CanteenWorkspaceEntry> createState() => _CanteenWorkspaceEntryState();
}

class _CanteenWorkspaceEntryState extends State<_CanteenWorkspaceEntry> {
  final _member = GlobalKey<_MemberCanteenViewState>();
  final _staff = GlobalKey<_StaffCanteenViewState>();
  bool _reviewStaff = false;

  bool _back() {
    if (!_reviewStaff) return _member.currentState?._back() ?? false;
    if (_staff.currentState?._back() ?? false) return true;
    setState(() => _reviewStaff = false);
    return true;
  }

  @override
  void didUpdateWidget(covariant _CanteenWorkspaceEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !widget.school.canReadStaffCanteen) {
      _reviewStaff = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    if (_reviewStaff && school.canReadStaffCanteen) {
      return _StaffCanteenView(key: _staff, school: school, runtime: runtime);
    }
    final member = _MemberCanteenView(
      key: _member,
      school: school,
      runtime: runtime,
    );
    if (!school.canReadStaffCanteen) return member;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton(
          onPressed: () => setState(() => _reviewStaff = true),
          child: const Text('Review staff meal schedules'),
        ),
        Expanded(child: member),
      ],
    );
  }
}

class _StaffCanteenView extends StatefulWidget {
  const _StaffCanteenView({
    super.key,
    required this.school,
    required this.runtime,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffCanteenView> createState() => _StaffCanteenViewState();
}

class _StaffCanteenViewState extends State<_StaffCanteenView> {
  StaffCanteenCategory? _category;
  bool _createDraft=false;
  StaffCanteenMenu? _editDraft;
  final _draftEdit=GlobalKey<_ReviewedCanteenDraftEditState>();
  final _draftCreation=GlobalKey<_ReviewedCanteenDraftCreationState>();
  StaffCanteenMenu? _menu;
  StaffCanteenMenu? _archive;
  final _servingDateInput = TextEditingController();
  bool _lookupServingDate = false;
  String? _servingDate;
  ({StaffCanteenCursor after, int page})? _categoryPosition;
  ({StaffCanteenCursor after, int page})? _menuPosition;

  // Keep only an opaque navigation position, never a prior page's rows.
  Future<T> _readPage<T>(CancelToken cancel, Future<T> Function() read) async {
    try {
      return await read();
    } on DirectoryFailure catch (failure) {
      if (mounted &&
          !cancel.isCancelled &&
          (failure.kind == DirectoryFailureKind.forbidden ||
              failure.kind == DirectoryFailureKind.signInRequired)) {
        _categoryPosition = null;
        _menuPosition = null;
      }
      rethrow;
    }
  }


  @override
  void dispose() {
    _draftCreation.currentState?._retire();
    _draftEdit.currentState?._retire();
    _servingDateInput.dispose();
    super.dispose();
  }

  bool _back() {
    if(_editDraft!=null){_draftEdit.currentState?._retire();setState((){_editDraft=null;_menu=null;});}
    else if(_createDraft){_draftCreation.currentState?._retire();setState(()=>_createDraft=false);}
    else if (_archive != null) {
      setState(() => _archive = null);
    } else if (_servingDate != null) {
      setState(() => _servingDate = null);
    } else if (_lookupServingDate) {
      _servingDateInput.clear();
      setState(() => _lookupServingDate = false);
    } else if (_menu != null) {
      setState(() => _menu = null);
    } else if (_category != null) {
      setState(() {
        _category = null;
        _menuPosition = null;
      });
    } else {
      return false;
    }
    return true;
  }

  Widget _page(List<Widget> rows) =>
      _List(count: rows.length, item: (_, index) => rows[index]);

  Widget _schedule(StaffCanteenMenu menu) {
    final date = menu.servingOn.toIso8601String().split('T').first;
    return Text(
      '${menu.state.label} · $date · ${menu.startsAt}–${menu.endsAt} · ${menu.timezone}',
    );
  }

  Widget _servingDateLookup(StaffCanteenCategory category) {
    final date = _servingDate;
    if (date == null) {
      return _page([
        Text(category.label),
        const Text('Find a saved menu by school-local serving date.'),
        TextField(
          controller: _servingDateInput,
          decoration: const InputDecoration(
            labelText: 'School-local serving date',
            hintText: 'YYYY-MM-DD',
          ),
          onChanged: (_) => setState(() {}),
        ),
        OutlinedButton(
          onPressed: staffCanteenServingDateValid(_servingDateInput.text)
              ? () {
                  FocusScope.of(context).unfocus();
                  setState(() => _servingDate = _servingDateInput.text);
                }
              : null,
          child: const Text('Check serving date'),
        ),
      ]);
    }
    final runtime = widget.runtime;
    return _WorkspacePager<StaffCanteenServingDate, Never>(
      load: (_, cancel) => _readPage(
        cancel,
        () => runtime.directory.staffCanteenMenuOnDate(
          widget.school, category, date, cancel: cancel,
        ),
      ),
      signOut: runtime.session.signOut,
      errorTitle: 'Saved menu for this serving date could not be verified',
      content: (result, _, refresh, _) {
        final menu = result.menu;
        return _page([
          _Heading('Saved serving-date menu', date),
          if (menu == null)
            const Text('No current draft or published menu is recorded for this date.')
          else ...[
            Text(menu.categoryLabel),
            _schedule(menu),
            for (final food in result.foods) Text(food),
            const Text('Saved food names only. This does not verify service.'),
          ],
          OutlinedButton(
            onPressed: refresh,
            child: const Text('Check this serving date again'),
          ),
        ]);
      },
    );
  }

  Widget _archivedDisposition(
    StaffCanteenCategory category,
    StaffCanteenMenu menu,
  ) {
    final runtime = widget.runtime;
    final date = menu.servingOn.toIso8601String().split('T').first;
    return _WorkspacePager<StaffCanteenArchivedDisposition, Never>(
      key: ObjectKey(menu),
      load: (_, cancel) => _readPage(
        cancel,
        () => runtime.directory.staffCanteenArchivedDisposition(
          widget.school,
          category,
          menu,
          cancel: cancel,
        ),
      ),
      signOut: runtime.session.signOut,
      errorTitle:
          'The withdrawal disposition for this menu could not be verified',
      content: (disposition, _, refresh, _) => _page([
        _Heading('Recorded menu withdrawal', 'School-local date: $date'),
        Text(switch (disposition) {
          StaffCanteenArchivedDisposition.abandonedDraft => 'Draft abandoned',
          StaffCanteenArchivedDisposition.publishedThenWithdrawn =>
            'Published, then withdrawn',
        }),
        const Text(
          'This does not confirm whether meals were served or what members saw.',
        ),
        OutlinedButton(
          onPressed: refresh,
          child: const Text('Check this exact menu again'),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final category = _category;
    final selected = _menu;
    final Widget content;
    if (category == null) {
      content = _WorkspacePager<
        StaffCanteenPage<StaffCanteenCategory>,
        StaffCanteenCursor
      >(
        initialPosition: _categoryPosition,
        load: (after, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffCanteenCategories(
            school, after: after, cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Staff meal categories could not be verified',
        content: (page, number, first, next) => _page([
          const Text('Choose a meal category to review saved menus.'),
          for (final row in page.rows)
            ListTile(
              title: Text(row.label),
              subtitle: Text(row.enabled ? 'Enabled' : 'Disabled'),
              onTap: () => setState(() => _category = row),
            ),
          _WorkspacePageStart(
            page: number,
            first: () {
              _categoryPosition = null;
              first();
            },
            label: 'Refresh categories',
          ),
          _WorkspacePageEnd(
            page: number,
            empty: page.rows.isEmpty ? 'No categories on this page.' : null,
            onNext: page.next == null
                ? null
                : () {
                    final after = page.next!;
                    _categoryPosition = (after: after, page: number + 1);
                    next(after);
                  },
          ),
        ]),
      );
    } else if(_editDraft!=null){
      content=_ReviewedCanteenDraftEditPane(key:_draftEdit,school:school,category:category,selected:_editDraft!,runtime:runtime,
        onBack:(){_draftEdit.currentState?._retire();if(mounted){setState((){_editDraft=null;_menu=null;});}});
    } else if(_createDraft){
      content=_ReviewedCanteenDraftCreationPane(key:_draftCreation,school:school,category:category,runtime:runtime,
        onBack:(){_draftCreation.currentState?._retire();if(mounted)setState(()=>_createDraft=false);});
    } else if (_archive case final archived?) {
      content = _archivedDisposition(category, archived);
    } else if (_lookupServingDate) {
      content = _servingDateLookup(category);
    } else if (selected == null) {
      content = _WorkspacePager<
        StaffCanteenPage<StaffCanteenMenu>,
        StaffCanteenCursor
      >(
        initialPosition: _menuPosition,
        load: (after, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffCanteenMenus(
            school, category, after: after, cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'Saved meal schedules could not be verified',
        content: (page, number, first, next) => _page([
          Text(category.label),
          if(runtime.directory.canOpenCanteenDraftCreation(school,category))
            OutlinedButton(onPressed:()=>setState(()=>_createDraft=true),child:const Text('Create private meal draft')),
          OutlinedButton(
            onPressed: () => setState(() => _lookupServingDate = true),
            child: const Text('Find menu by serving date'),
          ),
          for (final row in page.rows)
            ListTile(
              title: Text(row.categoryLabel),
              subtitle: _schedule(row),
              onTap: () => setState(() => _menu = row),
            ),
          _WorkspacePageStart(
            page: number,
            first: () {
              _menuPosition = null;
              first();
            },
            label: 'Refresh menus',
          ),
          _WorkspacePageEnd(
            page: number,
            empty: page.rows.isEmpty ? 'No menus on this page.' : null,
            onNext: page.next == null
                ? null
                : () {
                    final after = page.next!;
                    _menuPosition = (after: after, page: number + 1);
                    next(after);
                  },
          ),
        ]),
      );
    } else {
      content = _WorkspacePager<StaffCanteenMenuDetail, Never>(
        load: (_, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffCanteenMenu(
            school, category, selected, cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'That exact saved menu could not be verified',
        content: (detail, _, _, _) {
          final menu = detail.menu;
          if ((!school.canPublishStaffCanteen &&
                  !school.canAbandonStaffCanteenDraft &&
                  !runtime.directory.canOpenCanteenDraftEdit(school,category,menu)) ||
              menu.state != StaffCanteenMenuState.draft) {
            return _page([
              Text(menu.categoryLabel),
              _schedule(menu),
              if (menu.canCheckArchivedDisposition)
                OutlinedButton(
                  onPressed: () => setState(() => _archive = menu),
                  child: const Text('Check recorded withdrawal'),
                ),
              for (final food in detail.foods) Text(food),
              const Text('Saved food names only. No allergy or dietary advice.'),
            ]);
          }
          final date = menu.servingOn.toIso8601String().split('T').first;
          return _page([
            Text(menu.categoryLabel),
            ExpansionTile(
              title: const Text('Draft snapshot from when this page was opened'),
              children: [
                Text('$date · ${menu.startsAt}–${menu.endsAt} · ${menu.timezone}'),
                for (final food in detail.foods) Text(food),
                const Text('Saved food names only. No allergy or dietary advice.'),
              ],
            ),
            if(runtime.directory.canOpenCanteenDraftEdit(school,category,menu))
              OutlinedButton(onPressed:()=>setState(()=>_editDraft=menu),child:const Text('Edit private meal draft')),
            if (school.canPublishStaffCanteen)
              _StaffCanteenPublishAction(
                key: ValueKey((school, category, menu)),
                school: school,
                category: category,
                selected: menu,
                runtime: runtime,
              ),
            if (school.canAbandonStaffCanteenDraft)
              _StaffCanteenAbandonAction(
                key: ValueKey((school, category, menu, 'abandon')),
                school: school,
                category: category,
                selected: menu,
                runtime: runtime,
              ),
          ]);
        },
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Staff meal schedules'),
        if(category!=null&&runtime.directory.canOpenCanteenDraftCreation(school,category)&&selected==null)
          const Text('Saved meal schedules. Private draft creation is separate.')
        else if ((!school.canPublishStaffCanteen &&
                !school.canAbandonStaffCanteenDraft &&
                !(category!=null&&selected!=null&&runtime.directory.canOpenCanteenDraftEdit(school,category,selected))) ||
            selected?.state != StaffCanteenMenuState.draft)
          const Text('Read-only saved menus. No changes are available here.'),
        if (category != null)
          OutlinedButton(
            onPressed: _back,
            child: Text(
              _createDraft || _editDraft!=null ? 'Back to saved menus' : _archive != null
                  ? 'Back to this saved menu'
                  : _servingDate != null
                  ? 'Back to serving date entry'
                  : _lookupServingDate || selected != null
                  ? 'Back to saved menus'
                  : 'Back to meal categories',
            ),
          ),
        Expanded(child: content),
      ],
    );
  }
}


class _ReviewedCanteenDraftCreationPane extends StatefulWidget{
  const _ReviewedCanteenDraftCreationPane({super.key,required this.school,required this.category,
    required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffCanteenCategory category;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ReviewedCanteenDraftCreationPane> createState()=>_ReviewedCanteenDraftCreationState();
}

class _ReviewedCanteenDraftCreationState extends State<_ReviewedCanteenDraftCreationPane>{
  late final _school=widget.school,_category=widget.category,_runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  final _day=TextEditingController(),_start=TextEditingController(),_end=TextEditingController();
  final _foods=List.generate(12,(_)=>TextEditingController());
  int _foodCount=1;
  AccessLease? _lease;
  CancelToken? _request;
  VoidCallback? _cleanup;
  Timer? _expiry;
  ReviewedCanteenDraftCreation? _review;
  CanteenDraftCreationOutcome? _outcome;
  bool _retired=false,_failed=false,_invalid=false,_confirmed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.category,_category)&&
    identical(widget.runtime,_runtime)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canOpenCanteenDraftCreation(_school,_category);
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _clearInputs(){
    _day.clear();_start.clear();_end.clear();
    for(final input in _foods){input.clear();}
    _foodCount=1;
  }
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_review?.forget();_review=null;
    _clearInputs();_confirmed=false;_outcome=null;_expiry?.cancel();_expiry=null;
    _cleanup?.call();_cleanup=null;_lease=null;
  }
  void _changed(){if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current)))setState(_retire);}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_open());
  }
  @override
  void didUpdateWidget(covariant _ReviewedCanteenDraftCreationPane oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_retire();
    _day.dispose();_start.dispose();_end.dispose();for(final food in _foods){food.dispose();}
    super.dispose();
  }
  void _close(){_retire();widget.onBack();}
  Future<void> _open()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();setState(()=>_request=request);
    ReviewedCanteenDraftCreation? review;
    try{
      final lease=await _session.access();
      if(!_scope||!identical(_request,request)||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired)setState(_retire);});
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      review=await _runtime.directory.openCanteenDraftCreation(_school,_category,lease,cancel:request);
    }catch(_){/* Denied, unavailable or disabled is not a verified category. */}
    if(!_owns(request)){
      review?.forget();
      if(mounted&&!_retired&&identical(_request,request)){setState(_retire);}
      return;
    }
    setState((){_review=review;_request=null;_failed=review==null;});
  }
  Future<void> _prepare()async{
    final review=_review;
    if(!_current||review==null||review.proposal!=null||_request!=null||_outcome!=null)return;
    final names=[for(var i=0;i<_foodCount;i++)_foods[i].text];
    final proposal=reviewCanteenDraftProposal(_day.text,_start.text,_end.text,names);
    final schoolToday=review.schoolToday;
    if(proposal==null||schoolToday==null){setState(()=>_invalid=true);return;}
    if(!canteenDraftDateInWindow(proposal.day,schoolToday)){
      setState(()=>_invalid=true);return;
    }
    final request=CancelToken();setState((){_request=request;_invalid=false;});
    try{
      await _runtime.directory.reviewCanteenDraftCreation(_school,review,
        proposal.day,proposal.startsAt,proposal.endsAt,proposal.foods,cancel:request);
    }catch(_){
      if(_owns(request)){setState(_retire);}
      return;
    }
    if(!_owns(request))return;
    setState((){_request=null;_clearInputs();_confirmed=false;});
  }
  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
        (check?(_outcome!=CanteenDraftCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmCanteenDraftCreation(_school,review)))){
      return;
    }
    final request=CancelToken();setState((){_request=request;_confirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkCanteenDraftCreation(_school,review,cancel:request)
      :await _runtime.directory.confirmCanteenDraftCreation(_school,review,confirmed:true,cancel:request);
    if(!_owns(request)||!identical(_review,review))return;
    setState((){
      _request=null;_outcome=outcome;
      if(outcome!=CanteenDraftCreationOutcome.uncertain||!review.mayCheck){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(_lease!=null&&!_current){_retire();}
    if(_retired){
      return ListView(padding:const EdgeInsets.all(16),children:[
        const _Heading('Meal draft review closed','Return for a fresh exact current category review.'),
        TextButton(onPressed:_close,child:const Text('Return to saved menus')),
      ]);
    }
    final review=_review,proposal=review?.proposal,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Create private meal draft',review?.categoryLabel??'Checking selected category'),
      const Text('This records planned food names only. No publication, service, orders, payments, nutrition or allergy claims are verified.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact meal draft authority'),
      if(_failed)const Text('Current category and draft authority could not be verified. No draft is offered.'),
      if(review!=null&&proposal==null&&_outcome==null&&!busy)...[
        Text('School date: ${review.schoolToday} · Timezone: ${review.timezone}'),
        const Text('Enter future school-local date and times. Native validation checks the current date window and exact clock rules.'),
        TextField(controller:_day,decoration:const InputDecoration(labelText:'Draft serving date (YYYY-MM-DD)')),
        TextField(controller:_start,decoration:const InputDecoration(labelText:'Draft starts (HH:mm)')),
        TextField(controller:_end,decoration:const InputDecoration(labelText:'Draft ends (HH:mm)')),
        for(var i=0;i<_foodCount;i++)
          TextField(controller:_foods[i],maxLength:80,decoration:InputDecoration(labelText:'Food name ${i+1}')),
        if(_foodCount<12)OutlinedButton(onPressed:()=>setState(()=>_foodCount++),child:const Text('Add food name')),
        if(_foodCount>1)OutlinedButton(onPressed:()=>setState((){_foods[_foodCount-1].clear();_foodCount--;}),
          child:const Text('Remove last food name')),
        if(_invalid)const Text('Enter exact school-local date, ordered wall times and valid unique food names.'),
        FilledButton(onPressed:_prepare,child:const Text('Review exact meal draft')),
      ],
      if(review!=null&&proposal!=null&&_outcome==null&&!busy)...[
        Text('Reviewed date: ${proposal.day} · ${proposal.startsAt}–${proposal.endsAt} · ${review.timezone}'),
        for(final food in proposal.foods)Text(food),
        const Text('Preview only. One private draft will be created for the selected category and date.'),
        CheckboxListTile(value:_confirmed,onChanged:(value){if(_current)setState(()=>_confirmed=value==true);},
          title:const Text('Confirm this exact private meal draft once')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmCanteenDraftCreation(_school,review)
          ?()=>_submit(check:false):null,child:const Text('Save private meal draft once')),
      ],
      if(_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          CanteenDraftCreationOutcome.recorded=>'Exact private meal draft receipt and current saved definition matched. Nothing was published.',
          CanteenDraftCreationOutcome.observed=>'Exact private meal draft observed at its known receipt. No publication or service was verified.',
          CanteenDraftCreationOutcome.notSent=>'No draft request was sent. Return for fresh review.',
          CanteenDraftCreationOutcome.uncertain=>'Meal draft creation could not be verified. Do not resend or scan for a replacement.',
        })),
        if(_outcome==CanteenDraftCreationOutcome.uncertain&&review?.mayCheck==true&&!busy)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact meal draft without saving')),
      ],
      TextButton(onPressed:_close,child:const Text('Return to saved menus')),
    ]);
  }
}

class _ReviewedCanteenDraftEditPane extends StatefulWidget{
  const _ReviewedCanteenDraftEditPane({super.key,required this.school,required this.category,required this.selected,
    required this.runtime,required this.onBack});
  final SchoolMembership school;
  final StaffCanteenCategory category;
  final StaffCanteenMenu selected;
  final WorkspaceRuntime runtime;
  final VoidCallback onBack;
  @override
  State<_ReviewedCanteenDraftEditPane> createState()=>_ReviewedCanteenDraftEditState();
}

class _ReviewedCanteenDraftEditState extends State<_ReviewedCanteenDraftEditPane>{
  late final _school=widget.school,_category=widget.category,_selected=widget.selected,_runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _generation=_session.generation,_epoch=_session.protectedReadEpoch;
  final _day=TextEditingController(),_start=TextEditingController(),_end=TextEditingController();
  final _foods=List.generate(12,(_)=>TextEditingController());
  int _foodCount=1;
  AccessLease? _lease;
  CancelToken? _request;
  VoidCallback? _cleanup;
  Timer? _expiry;
  ReviewedCanteenDraftEdit? _review;
  CanteenDraftCreationOutcome? _outcome;
  bool _retired=false,_failed=false,_invalid=false,_confirmed=false;
  bool get _scope=>mounted&&!_retired&&identical(widget.school,_school)&&identical(widget.category,_category)&&identical(widget.selected,_selected)&&
    identical(widget.runtime,_runtime)&&_session.generation==_generation&&_session.protectedReadEpoch==_epoch&&
    _runtime.directory.canOpenCanteenDraftEdit(_school,_category,_selected);
  bool get _current=>_scope&&_lease!=null&&_session.isCurrentBearer(_lease!);
  bool _owns(CancelToken request)=>_current&&identical(_request,request)&&!request.isCancelled;
  void _clearInputs(){
    _day.clear();_start.clear();_end.clear();
    for(final input in _foods){input.clear();}
    _foodCount=1;
  }
  void _retire(){
    if(_retired)return;
    _retired=true;_request?.cancel();_request=null;_review?.forget();_review=null;
    _clearInputs();_confirmed=false;_outcome=null;_expiry?.cancel();_expiry=null;
    _cleanup?.call();_cleanup=null;_lease=null;
  }
  void _changed(){if(mounted&&!_retired&&(!_scope||(_lease!=null&&!_current)))setState(_retire);}
  @override
  void initState(){
    super.initState();_session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_open());
  }
  @override
  void didUpdateWidget(covariant _ReviewedCanteenDraftEditPane oldWidget){
    super.didUpdateWidget(oldWidget);if(!_scope){_retire();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_retire();
    _day.dispose();_start.dispose();_end.dispose();for(final food in _foods){food.dispose();}
    super.dispose();
  }
  void _close(){_retire();widget.onBack();}
  Future<void> _open()async{
    if(!_scope||_request!=null)return;
    final request=CancelToken();setState(()=>_request=request);
    ReviewedCanteenDraftEdit? review;
    try{
      final lease=await _session.access();
      if(!_scope||!identical(_request,request)||!_session.isCurrentBearer(lease))throw const NoWorkspaceSession();
      _lease=lease;
      _cleanup=_session.registerAccessCleanup(lease,(){if(mounted&&!_retired)setState(_retire);});
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      review=await _runtime.directory.openCanteenDraftEdit(_school,_category,_selected,lease,cancel:request);
    }catch(_){/* Denied, unavailable or disabled is not a verified category. */}
    if(!_owns(request)){
      review?.forget();
      if(mounted&&!_retired&&identical(_request,request)){setState(_retire);}
      return;
    }
    setState((){
      _review=review;_request=null;_failed=review==null;
      if(review!=null){
        _day.text=review.day??'';_start.text=review.originalStart??'';_end.text=review.originalEnd??'';
        final foods=review.originalFoods;_foodCount=foods.length;
        for(var i=0;i<foods.length;i++){_foods[i].text=foods[i];}
      }
    });
  }
  Future<void> _prepare()async{
    final review=_review;
    if(!_current||review==null||review.proposal!=null||_request!=null||_outcome!=null)return;
    final names=[for(var i=0;i<_foodCount;i++)_foods[i].text];
    final proposal=reviewCanteenDraftProposal(_day.text,_start.text,_end.text,names);
    final schoolToday=review.schoolToday;
    if(proposal==null||schoolToday==null){setState(()=>_invalid=true);return;}
    if(!canteenDraftDateInWindow(proposal.day,schoolToday)){
      setState(()=>_invalid=true);return;
    }
    final request=CancelToken();setState((){_request=request;_invalid=false;});
    try{
      await _runtime.directory.reviewCanteenDraftEdit(_school,review,
        proposal.startsAt,proposal.endsAt,proposal.foods,cancel:request);
    }catch(_){
      if(_owns(request)){setState(_retire);}
      return;
    }
    if(!_owns(request))return;
    setState((){_request=null;_clearInputs();_confirmed=false;});
  }
  Future<void> _submit({required bool check})async{
    final review=_review;
    if(!_current||review==null||_request!=null||
        (check?(_outcome!=CanteenDraftCreationOutcome.uncertain||!review.mayCheck):
          (!_confirmed||_outcome!=null||!_runtime.directory.canConfirmCanteenDraftEdit(_school,review)))){
      return;
    }
    final request=CancelToken();setState((){_request=request;_confirmed=false;});
    final outcome=check
      ?await _runtime.directory.checkCanteenDraftEdit(_school,review,cancel:request)
      :await _runtime.directory.confirmCanteenDraftEdit(_school,review,confirmed:true,cancel:request);
    if(!_owns(request)||!identical(_review,review))return;
    setState((){
      _request=null;_outcome=outcome;
      if(outcome!=CanteenDraftCreationOutcome.uncertain||!review.mayCheck){review.forget();_review=null;}
    });
  }
  @override
  Widget build(BuildContext context){
    if(_lease!=null&&!_current){_retire();}
    if(_retired){
      return ListView(padding:const EdgeInsets.all(16),children:[
        const _Heading('Meal draft review closed','Return for a fresh exact current category review.'),
        TextButton(onPressed:_close,child:const Text('Return to saved menus')),
      ]);
    }
    final review=_review,proposal=review?.proposal,busy=_request!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      _Heading('Edit private meal draft',review?.categoryLabel??'Checking selected draft'),
      const Text('This records planned food names only. No publication, service, orders, payments, nutrition or allergy claims are verified.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact meal draft authority'),
      if(_failed)const Text('Current category and draft authority could not be verified. No edit is offered.'),
      if(review!=null&&proposal==null&&_outcome==null&&!busy)...[
        Text('School date: ${review.schoolToday} · Timezone: ${review.timezone}'),
        const Text('Edit school-local wall times and food names; serving date is unchanged. Native validation checks the current date window and exact clock rules.'),
        Text('Unchanged serving date: ${review.day}'),
        TextField(controller:_start,decoration:const InputDecoration(labelText:'Draft starts (HH:mm)')),
        TextField(controller:_end,decoration:const InputDecoration(labelText:'Draft ends (HH:mm)')),
        for(var i=0;i<_foodCount;i++)
          TextField(controller:_foods[i],maxLength:80,decoration:InputDecoration(labelText:'Food name ${i+1}')),
        if(_foodCount<12)OutlinedButton(onPressed:()=>setState(()=>_foodCount++),child:const Text('Add food name')),
        if(_foodCount>1)OutlinedButton(onPressed:()=>setState((){_foods[_foodCount-1].clear();_foodCount--;}),
          child:const Text('Remove last food name')),
        if(_invalid)const Text('Enter exact school-local date, ordered wall times and valid unique food names.'),
        FilledButton(onPressed:_prepare,child:const Text('Review exact meal edit')),
      ],
      if(review!=null&&proposal!=null&&_outcome==null&&!busy)...[
        Text('Original: ${review.day} · ${review.originalStart}–${review.originalEnd}'),
        for(final name in review.originalFoods)Text(name),
        Text('Reviewed date: ${proposal.day} · ${proposal.startsAt}–${proposal.endsAt} · ${review.timezone}'),
        for(final food in proposal.foods)Text(food),
        const Text('Preview only. One reviewed change will be saved to this exact DRAFT revision.'),
        CheckboxListTile(value:_confirmed,onChanged:(value){if(_current)setState(()=>_confirmed=value==true);},
          title:const Text('Confirm this exact private meal edit once')),
        FilledButton(onPressed:_confirmed&&_runtime.directory.canConfirmCanteenDraftEdit(_school,review)
          ?()=>_submit(check:false):null,child:const Text('Save private meal edit once')),
      ],
      if(_outcome!=null)...[
        Semantics(liveRegion:true,child:Text(switch(_outcome!){
          CanteenDraftCreationOutcome.recorded=>'Exact private meal edit receipt and current saved definition matched. Nothing was published.',
          CanteenDraftCreationOutcome.observed=>'Exact desired private meal revision observed; this does not establish which request wrote it. No publication or service was verified.',
          CanteenDraftCreationOutcome.notSent=>'No edit request was sent. Return for fresh review.',
          CanteenDraftCreationOutcome.uncertain=>'Meal edit could not be verified. Do not resend.',
        })),
        if(_outcome==CanteenDraftCreationOutcome.uncertain&&review?.mayCheck==true&&!busy)
          OutlinedButton(onPressed:()=>_submit(check:true),child:const Text('Check exact meal edit without saving')),
      ],
      TextButton(onPressed:_close,child:const Text('Return to saved menus')),
    ]);
  }
}
