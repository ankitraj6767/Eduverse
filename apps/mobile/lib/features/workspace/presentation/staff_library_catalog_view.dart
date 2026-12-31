part of 'workspace_screen.dart';

class _LibraryWorkspaceEntry extends StatefulWidget {
  const _LibraryWorkspaceEntry({
    super.key,
    required this.school,
    required this.runtime,
    required this.openLoans,
    required this.openReservations,
    required this.returnFences,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final void Function(LibraryCatalogAccess, {required bool guardian}) openLoans;
  final ValueChanged<LibraryCatalogAccess> openReservations;
  final List<StaffLibraryReturnFence> returnFences;

  @override
  State<_LibraryWorkspaceEntry> createState() => _LibraryWorkspaceEntryState();
}

class _LibraryWorkspaceEntryState extends State<_LibraryWorkspaceEntry> {
  final _member = GlobalKey<_MemberLibraryViewState>();
  final _staff = GlobalKey<_StaffLibraryCatalogViewState>();
  bool _showRegister = false;

  bool _returnToSearch() {
    if (!_showRegister) return _member.currentState?._returnToSearch() ?? false;
    if (_staff.currentState?._back() ?? false) return true;
    setState(() => _showRegister = false);
    return true;
  }

  @override
  void didUpdateWidget(covariant _LibraryWorkspaceEntry oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime) ||
        !widget.school.canReadStaffLibraryCatalog) {
      _showRegister = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    if (_showRegister && school.canReadStaffLibraryCatalog) {
      return _StaffLibraryCatalogView(
        key: _staff,
        school: school,
        runtime: runtime,
        returnFences: widget.returnFences,
      );
    }
    final member = _MemberLibraryView(
      key: _member,
      school: school,
      runtime: runtime,
      openLoans: widget.openLoans,
      openReservations: widget.openReservations,
    );
    if (!school.canReadStaffLibraryCatalog) return member;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton(
          onPressed: () => setState(() => _showRegister = true),
          child: const Text('Review staff book register'),
        ),
        Expanded(child: member),
      ],
    );
  }
}

class _StaffLibraryCatalogView extends StatefulWidget {
  const _StaffLibraryCatalogView({
    super.key,
    required this.school,
    required this.runtime,
    required this.returnFences,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final List<StaffLibraryReturnFence> returnFences;

  @override
  State<_StaffLibraryCatalogView> createState() =>
      _StaffLibraryCatalogViewState();
}

class _StaffLibraryCatalogViewState extends State<_StaffLibraryCatalogView> {
  StaffCatalogBook? _book;
  StaffCatalogBook? _detailBook,_mutationSeed;
  AccessLease? _detailLease,_mutationLease;
  bool? _copyMutation;
  bool _replacementMutation=false;
  bool _freshMutationRegister=false;
  StaffCatalogBookState? _titleState;
  bool _showTitleStates = false;
  final _titleSearchEntry = TextEditingController();
  LibraryCatalogSearch? _titleSearch;
  String _titleSearchLiteral = '';
  bool _showTitleSearch = false;
  bool _invalidTitleSearch = false;

  void _applyTitleSearch() {
    final search = LibraryCatalogSearch.tryParse(_titleSearchEntry.text);
    if (search == null) {
      setState(() => _invalidTitleSearch = true);
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _showTitleSearch = false;
      _invalidTitleSearch = false;
      final literal = _titleSearchEntry.text.trim();
      if (_titleSearchLiteral == literal) return;
      _titleSearchLiteral = literal;
      _titleSearch = search.isEmpty ? null : search;
      _bookPosition = null;
      _creationEntryLease = null;
    });
  }
  void _chooseTitleState(StaffCatalogBookState? state) {
    setState(() {
      _showTitleStates = false;
      if (_titleState == state) return;
      _titleState = state;
      _bookPosition = null;
      _creationEntryLease = null;
    });
  }
  final _mutationPane=GlobalKey<_ReviewedLibrarySelectedMutationState>();

  void _forgetSelectedMutation(){
    _mutationPane.currentState?._retire();
    _detailBook=null;_detailLease=null;_mutationSeed=null;_mutationLease=null;
    _copyMutation=null;_replacementMutation=false;_book=null;_bookPosition=null;_freshMutationRegister=true;
  }

  Future<StaffCatalogBook> _readSelectedDetail(SchoolMembership school,WorkspaceRuntime runtime,
      StaffCatalogBook selected,CancelToken cancel)async{
    _detailBook=null;_detailLease=null;
    AccessLease? lease;
    if(school.permissions.contains('library.manage')){
      try{lease=await runtime.session.access();}catch(_){}
    }
    final exact=await _readPage(cancel,()=>runtime.directory.staffLibraryBook(school,selected,cancel:cancel));
    if(mounted&&!cancel.isCancelled&&identical(widget.school,school)&&identical(widget.runtime,runtime)&&
        identical(_book,selected)&&lease!=null&&runtime.session.isCurrentBearer(lease)){
      _detailBook=exact;_detailLease=lease;
    }
    return exact;
  }

  bool _canSelectedMutation(StaffCatalogBook book,bool copy,{bool replacement=false}){
    final lease=_detailLease;
    return mounted&&identical(_detailBook,book)&&lease!=null&&widget.runtime.session.isCurrentBearer(lease)&&
      (replacement?widget.runtime.directory.canReviewLibraryDraftReplacement(widget.school,book):copy?widget.runtime.directory.canReviewLibraryCopyCreation(widget.school,book):
        widget.runtime.directory.canReviewLibraryTitleWithdrawal(widget.school,book));
  }

  void _openSelectedMutation(StaffCatalogBook selected,StaffCatalogBook book,bool copy,{bool replacement=false}){
    if(!identical(_book,selected)||!_canSelectedMutation(book,copy,replacement:replacement))return;
    setState((){
      _mutationSeed=book;_mutationLease=_detailLease;_copyMutation=copy;_replacementMutation=replacement;
      _detailBook=null;_detailLease=null;_book=null;_bookPosition=null;
    });
  }
  bool _publishingTitle=false;
  bool _creatingTitle=false,_freshTitleRegister=false;
  AccessLease? _creationEntryLease,_creationOwner;
  VoidCallback? _creationUnregister;
  StaffCatalogBook? _queueBook;
  (int, int)? _queueEpoch;

  void _forgetTitlePublication(){
    _publishingTitle=false;
    _book=null;
    _bookPosition=null;
  }

  void _forgetTitleCreation({bool fresh=true}){
    _creationUnregister?.call();_creationUnregister=null;
    _creationEntryLease=null;_creationOwner=null;_creatingTitle=false;
    _book=null;_bookPosition=null;_freshTitleRegister=fresh;
  }

  Future<StaffCatalogPage<StaffCatalogBook>> _readTitleRegister(SchoolMembership school,
      WorkspaceRuntime runtime,StaffCatalogCursor? after,CancelToken cancel,StaffCatalogBookState? state,LibraryCatalogSearch? search)async{
    AccessLease? lease;
    _creationEntryLease=null;
    if(runtime.directory.canReviewLibraryTitleCreation(school)){
      try{lease=await runtime.session.access();}catch(_){
        // The ordinary catalogue remains available without a creation lease.
      }
    }
    final page=await _readPage(cancel,()=>runtime.directory.staffLibraryBooks(school,after:after,cancel:cancel,state:state,search:search));
    if(mounted&&!cancel.isCancelled&&identical(widget.school,school)&&identical(widget.runtime,runtime)&&
        !_creatingTitle&&!_freshTitleRegister&&_book==null&&_titleState==state&&identical(_titleSearch,search)&&lease!=null&&runtime.session.isCurrentBearer(lease)){
      _creationEntryLease=lease;
    }
    return page;
  }

  void _openTitleCreation(){
    final school=widget.school,runtime=widget.runtime,lease=_creationEntryLease,session=runtime.session;
    if(_book!=null||_creatingTitle||_freshTitleRegister||!runtime.directory.canReviewLibraryTitleCreation(school)){return;}
    if(lease==null||!session.isCurrentBearer(lease)){
      setState(_forgetTitleCreation);return;
    }
    try{
      _creationOwner=lease;
      _creationUnregister=session.registerAccessCleanup(lease,(){
        if(mounted&&identical(_creationOwner,lease)){setState(_forgetTitleCreation);}
      });
      setState((){_bookPosition=null;_creatingTitle=true;});
    }on NoWorkspaceSession{setState(_forgetTitleCreation);}
  }

  void _forgetQueue() {
    _queueBook = null;
    _queueEpoch = null;
  }

  bool _showCopies = false;
  ({StaffCatalogCursor after, int page})? _bookPosition;
  ({StaffCatalogCursor after, int page})? _copyPosition;
  StaffCatalogCopy? _retirementCopy;
  StaffCatalogCopy? _checkedCopy;
  StaffCatalogCopyLoan? _openPointer;
  ({StaffCatalogCopyLoan pointer, StaffCirculationLoan loan})?
  _circulationSelection;
  final _circulation = GlobalKey<_StaffCirculationViewState>();
  (int, int)? _checkEpoch;

  void _forgetCopyLoan() {
    _checkedCopy = null;
    _openPointer = null;
    _circulationSelection = null;
    _checkEpoch = null;
  }

  @override
  void didUpdateWidget(covariant _StaffLibraryCatalogView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.school, widget.school) ||
        !identical(oldWidget.runtime, widget.runtime)) {
      if(_copyMutation!=null){_forgetSelectedMutation();}
      _detailBook=null;_detailLease=null;
      _forgetTitleCreation(fresh:false);
      _titleState = null;
      _showTitleStates = false;
      _titleSearchEntry.clear();
      _titleSearch = null;
      _titleSearchLiteral = '';
      _showTitleSearch = false;
      _invalidTitleSearch = false;
      _book = null;
      _publishingTitle=false;
      _forgetQueue();
      _showCopies = false;
      _bookPosition = null;
      _copyPosition = null;
      _retirementCopy = null;
      _forgetCopyLoan();
    } else {
      if(_copyMutation!=null&&!widget.school.permissions.contains('library.manage')){
        _forgetSelectedMutation();
      }
      if(_creatingTitle&&!widget.school.permissions.contains('library.manage')){
        _forgetTitleCreation();
      }
      if(_publishingTitle&&!widget.school.permissions.contains('library.manage')){
        _forgetTitlePublication();
      }
      if (!widget.school.canRetireStaffCatalogCopy) _retirementCopy = null;
      if (!widget.school.canReadStaffCirculation) _forgetCopyLoan();
      if (!widget.school.canReadStaffReservationQueue) _forgetQueue();
    }
  }

  @override
  void dispose(){
    _titleSearchEntry.dispose();
    _mutationPane.currentState?._retire();
    _mutationSeed=null;_mutationLease=null;_detailBook=null;_detailLease=null;
    _creationUnregister?.call();_creationUnregister=null;
    _creationEntryLease=null;_creationOwner=null;
    super.dispose();
  }

  Future<({T? value})> _copyLoanResult<T extends Object>(
    Future<T> Function() read,
  ) async {
    try {
      return (value: await read());
    } on DirectoryFailure catch (error) {
      if (error.kind == DirectoryFailureKind.signInRequired) rethrow;
      return (value: null);
    }
  }

  Widget _copyLoanNotice(String title, String message, VoidCallback retry) =>
      _Notice(title, message, actions: [('Check again', retry)]);

  Widget _copyLoanView(
    SchoolMembership school,
    WorkspaceRuntime runtime,
    StaffCatalogBook book,
    StaffCatalogCopy copy,
  ) {
    final session = runtime.session;
    final selection = _circulationSelection;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (selection == null)
          OutlinedButton(
            onPressed: _back,
            child: const Text('Back to physical copies'),
          ),
        Expanded(
          child: ListenableBuilder(
            listenable: session,
            builder: (context, _) {
              if (session.phase != SessionPhase.signedIn ||
                  session.protectedReadsSuspended ||
                  _checkEpoch != (session.generation, session.protectedReadEpoch) ||
                  !school.canReadStaffLibraryCatalog ||
                  !school.canReadStaffCirculation) {
                return const _Notice(
                  'Recorded loan could not be checked',
                  'Go back to the copy register to start a new check.',
                );
              }
              if (selection != null) {
                return _StaffCirculationView(
                  key: _circulation,
                  school: school,
                  runtime: runtime,
                  returnFences: widget.returnFences,
                  catalogueSelection: selection,
                  onCatalogueExit: () {
                    if (mounted &&
                        identical(_circulationSelection, selection)) {
                      setState(() {
                        _circulationSelection = null;
                        _openPointer = null;
                      });
                    }
                  },
                );
              }
              if (_openPointer case final pointer?) {
                return _WorkspacePager<({StaffCirculationLoan? value}), Never>(
                  key: ValueKey(pointer),
                  load: (_, cancel) => _copyLoanResult(() =>
                      runtime.directory.openStaffCatalogCopyLoan(
                        school, pointer, cancel: cancel,
                      )),
                  signOut: session.signOut,
                  errorTitle: 'Recorded loan could not be checked',
                  content: (record, _, refresh, _) {
                    final loan = record.value;
                    if (loan == null) {
                      return _copyLoanNotice(
                        'Recorded loan could not be checked',
                        'No loan details are shown. This does not establish whether the copy is available.',
                        refresh,
                      );
                    }
                    return ListView(
                      children: [
                        ..._staffCirculationLoanDetails(
                          loan,
                          MaterialLocalizations.of(context).formatFullDate,
                        ),
                        const Text('Read-only loan check. No loan was changed.'),
                        OutlinedButton(
                          onPressed: refresh,
                          child: const Text('Refresh this exact loan'),
                        ),
                        OutlinedButton(
                          onPressed: () {
                            if (mounted &&
                                identical(_openPointer, pointer) &&
                                _checkEpoch ==
                                    (
                                      session.generation,
                                      session.protectedReadEpoch,
                                    ) &&
                                session.phase == SessionPhase.signedIn &&
                                !session.protectedReadsSuspended) {
                              setState(() {
                                _circulationSelection = (
                                  pointer: pointer,
                                  loan: loan,
                                );
                              });
                            }
                          },
                          child: const Text('Open in staff circulation'),
                        ),
                      ],
                    );
                  },
                );
              }
              return _WorkspacePager<({StaffCatalogCopyLoan? value}), Never>(
                key: ValueKey(copy),
                load: (_, cancel) => _copyLoanResult(() =>
                    runtime.directory.checkStaffCatalogCopyLoan(
                      school, book, copy, cancel: cancel,
                    )),
                signOut: session.signOut,
                errorTitle: 'Recorded loan could not be checked',
                content: (record, _, refresh, _) {
                  final pointer = record.value;
                  if (pointer == null) {
                    return _copyLoanNotice(
                      'Recorded loan could not be checked',
                      'No loan details are shown. This does not establish whether the copy is available.',
                      refresh,
                    );
                  }
                  return _Notice(
                    'Recorded loan for this copy',
                    'An unreturned loan was recorded when checked. Open the exact record to read its current details.',
                    actions: [
                      ('Open this exact loan record', () => setState(() => _openPointer = pointer)),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  // Keep only an opaque navigation position, never a prior page's rows.
  Future<T> _readPage<T>(CancelToken cancel, Future<T> Function() read) async {
    try {
      return await read();
    } on DirectoryFailure catch (failure) {
      if (mounted &&
          !cancel.isCancelled &&
          (failure.kind == DirectoryFailureKind.forbidden ||
              failure.kind == DirectoryFailureKind.signInRequired)) {
        _bookPosition = null;
      }
      rethrow;
    }
  }


  Widget _reservationQueue(
    SchoolMembership school,
    WorkspaceRuntime runtime,
    StaffCatalogBook book,
  ) {
    final session = runtime.session;
    if (!school.canReadStaffReservationQueue ||
        session.phase != SessionPhase.signedIn ||
        session.protectedReadsSuspended ||
        _queueEpoch != (session.generation, session.protectedReadEpoch)) {
      return _Notice(
        'Reservation queue access is unavailable',
        'Go back to the book register to make a new selection.',
        actions: [('Back to exact book', _back)],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton(
          onPressed: _back,
          child: const Text('Back to exact book'),
        ),
        Expanded(
          child:
              _WorkspacePager<
                StaffReservationQueuePage,
                StaffReservationQueueCursor
              >(
                key: ObjectKey(book),
                load: (after, cancel) =>
                    runtime.directory.staffReservationQueue(
                      school,
                      book,
                      after: after,
                      cancel: cancel,
                    ),
                signOut: session.signOut,
                errorTitle: 'This reservation queue could not be verified',
                content: (page, number, first, next) => _List(
                  count: 4 + page.statuses.length,
                  item: (context, index) {
                    if (index == 0) {
                      return _Heading('Current reservation queue', book.title);
                    }
                    if (index == 1) {
                      return const Text(
                        'Positions may change. Ready reflects currently free copies, not an assignment to a specific copy.',
                      );
                    }
                    if (index == 2) {
                      return _WorkspacePageStart(
                        page: number,
                        first: first,
                        label: 'Refresh reservation queue',
                      );
                    }
                    if (index == 3 + page.statuses.length) {
                      return _WorkspacePageEnd(
                        page: number,
                        empty: page.statuses.isEmpty
                            ? 'No eligible live reservations on this page.'
                            : null,
                        onNext: page.next == null
                            ? null
                            : () => next(page.next!),
                      );
                    }
                    final entry = page.statuses[index - 3];
                    final expires = MaterialLocalizations.of(context)
                        .formatFullDate(entry.expiresOn);
                    return ListTile(
                      title: Text(
                        'Position ${entry.position} · ${entry.ready ? 'Ready' : 'Waiting'}',
                      ),
                      subtitle: Text(
                        'Expires at the start of $expires (recorded school date)',
                      ),
                    );
                  },
                ),
              ),
        ),
      ],
    );
  }

  bool _back() {
    if(_copyMutation!=null){
      setState(_forgetSelectedMutation);
    }else if(_freshMutationRegister){
      return false;
    }else if (_creatingTitle) {
      setState(_forgetTitleCreation);
    } else if (_freshTitleRegister) {
      return false;
    } else if (_publishingTitle) {
      setState(_forgetTitlePublication);
    } else if (_retirementCopy != null) {
      setState(() => _retirementCopy = null);
    } else if (_circulationSelection != null) {
      if (_circulation.currentState?._back() ?? false) return true;
      setState(_forgetCopyLoan);
    } else if (_queueBook != null) {
      setState(_forgetQueue);
    } else if (_checkedCopy != null) {
      setState(_forgetCopyLoan);
    } else if (_showCopies) {
      setState(() {
        _copyPosition = null;
        _showCopies = false;
      });
    } else if (_book != null) {
      setState(() => _book = null);
    } else {
      return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final school = widget.school;
    final runtime = widget.runtime;
    final selected = _book;
    if(_copyMutation case final copy?){
      final lease=_mutationLease;
      if(lease==null||!runtime.session.isCurrentBearer(lease)){
        _forgetSelectedMutation();
      }else{
        return _ReviewedLibrarySelectedMutation(key:_mutationPane,school:school,runtime:runtime,lease:lease,copy:copy,replacement:_replacementMutation,
          take:(){final seed=_mutationSeed;_mutationSeed=null;return seed;},
          forget:(){_mutationSeed=null;_mutationLease=null;},
          close:()=>setState(_forgetSelectedMutation));
      }
    }
    if(_freshMutationRegister){
      return _Notice('Fresh library register required','The selected review was cleared. Load the current register explicitly.',
        actions:runtime.session.phase==SessionPhase.signedIn&&!runtime.session.protectedReadsSuspended
          ?[('Load fresh library register',()=>setState(()=>_freshMutationRegister=false))]:const []);
    }
    if(_creatingTitle){
      final owner=_creationOwner;
      if(owner==null||!runtime.session.isCurrentBearer(owner)){
        return _Notice('Private title creation is no longer current','Return for a fresh register load.',
          actions:[('Return to library titles',()=>setState(_forgetTitleCreation))]);
      }
      return _ReviewedLibraryTitleCreationView(
        key:ValueKey(('reviewed-library-title-creation',school,runtime,owner)),
        school:school,runtime:runtime,lease:owner,close:()=>setState(_forgetTitleCreation),
      );
    }
    if(_freshTitleRegister){
      return _Notice('Fresh library register required','The private title review was cleared. Load the current register explicitly.',
        actions:runtime.session.phase==SessionPhase.signedIn&&!runtime.session.protectedReadsSuspended
          ?[('Load fresh library register',()=>setState(()=>_freshTitleRegister=false))]:const []);
    }
    if(selected!=null&&_publishingTitle){
      return _ReviewedLibraryTitlePublicationView(
        key:ValueKey(('reviewed-library-title',school,runtime,selected,runtime.session.generation,runtime.session.protectedReadEpoch)),
        school:school,runtime:runtime,book:selected,close:(){
          if(mounted&&_publishingTitle&&identical(widget.school,school)&&identical(widget.runtime,runtime)&&identical(_book,selected)){
            setState(_forgetTitlePublication);
          }
        },
      );
    }
    final retirement = _retirementCopy;
    if (selected != null && retirement != null) {
      return _StaffCopyRetirementPane(
        key: ObjectKey(retirement),
        school: school,
        runtime: runtime,
        book: selected,
        copy: retirement,
        back: _back,
      );
    }
    final queueBook = _queueBook;
    if (queueBook != null) return _reservationQueue(school, runtime, queueBook);
    final loanCopy = _checkedCopy;
    if (selected != null && loanCopy != null) {
      return _copyLoanView(school, runtime, selected, loanCopy);
    }
    final Widget content;
    if (selected == null) {
      final state = _titleState;
      final search = _titleSearch;
      content = _WorkspacePager<StaffCatalogPage<StaffCatalogBook>, StaffCatalogCursor>(
        key: ValueKey((state, search)),
        initialPosition: _bookPosition,
        load: (after, cancel) => _readTitleRegister(school,runtime,after,cancel,state,search),
        signOut: runtime.session.signOut,
        errorTitle: 'Staff book register could not be verified',
        content: (page, number, first, next) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _StaffLibraryInventorySection(
                key: ValueKey((school, runtime, number)),
                school: school,
                runtime: runtime,
              ),
              const Text('Choose an exact book to review its record.'),
              if(runtime.directory.canReviewLibraryTitleCreation(school))
                OutlinedButton(onPressed:_openTitleCreation,child:const Text('Review creation of a private library title')),
              for (final book in page.rows)
                ListTile(
                  title: Text(book.title),
                  subtitle: Text(book.state.label),
                  onTap: () => setState(() => _book = book),
                ),
              _WorkspacePageStart(
                page: number,
                first: () {
                  _bookPosition = null;
                  first();
                },
                label: 'Refresh book register',
              ),
              _WorkspacePageEnd(
                page: number,
                empty: page.rows.isEmpty ? 'No books on this page.' : null,
                onNext: page.next == null
                    ? null
                    : () {
                        final after = page.next!;
                        _bookPosition = (after: after, page: number + 1);
                        next(after);
                      },
              ),
            ],
          ),
        ),
      );
    } else if (!_showCopies) {
      content = _WorkspacePager<StaffCatalogBook, Never>(
        load: (_, cancel) => _readSelectedDetail(school,runtime,selected,cancel),
        signOut: runtime.session.signOut,
        errorTitle: 'That exact book could not be verified',
        content: (book, _, _, _) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(book.title),
              Text(book.state.label),
              if (book.author case final author?) Text('Author: $author'),
              if (book.isbn case final isbn?) Text('ISBN: $isbn'),
              if(runtime.directory.canReviewLibraryTitlePublication(school,book))
                OutlinedButton(onPressed:(){
                  if(mounted&&identical(widget.school,school)&&identical(widget.runtime,runtime)&&identical(_book,selected)&&
                      runtime.directory.canReviewLibraryTitlePublication(school,book)){
                    setState((){_book=book;_publishingTitle=true;});
                  }
                },child:const Text('Review publication of this draft title')),
              if(_canSelectedMutation(book,false))
                OutlinedButton(onPressed:()=>_openSelectedMutation(selected,book,false),child:const Text('Review withdrawal of this published title')),
              if(_canSelectedMutation(book,false,replacement:true))
                OutlinedButton(onPressed:()=>_openSelectedMutation(selected,book,false,replacement:true),child:const Text('Review replacement of this empty draft title')),
              if(_canSelectedMutation(book,true))
                OutlinedButton(onPressed:()=>_openSelectedMutation(selected,book,true),child:const Text('Review creation of one copy record')),
              OutlinedButton(
                onPressed: () => setState(() => _showCopies = true),
                child: const Text('Review this book’s physical copies'),
              ),
              _StaffKnownAccessionSection(
                key: ObjectKey(book),
                school: school,
                runtime: runtime,
                book: book,
              ),
              if (school.canReadStaffReservationQueue &&
                  book.state == StaffCatalogBookState.published)
                OutlinedButton(
                  onPressed: () => setState(() {
                    final session = runtime.session;
                    _queueEpoch = (
                      session.generation,
                      session.protectedReadEpoch,
                    );
                    _queueBook = book;
                  }),
                  child: const Text('View this book’s reservation queue'),
                ),
            ],
          ),
        ),
      );
    } else {
      content = _WorkspacePager<StaffCatalogPage<StaffCatalogCopy>, StaffCatalogCursor>(
        initialPosition: _copyPosition,
        load: (after, cancel) => _readPage(
          cancel,
          () => runtime.directory.staffLibraryCopyPage(
            school,
            selected,
            after: after,
            cancel: cancel,
          ),
        ),
        signOut: runtime.session.signOut,
        errorTitle: 'This book’s copy inventory could not be verified',
        content: (page, number, first, next) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Physical copy register'),
              const Text('Recorded accession status only.'),
              for (final copy in page.rows) ...[
                ListTile(
                  title: Text(copy.accession),
                  subtitle: Text(copy.retired ? 'Retired' : 'Active record'),
                ),
                if (school.canRetireStaffCatalogCopy && !copy.retired)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () =>
                          setState(() => _retirementCopy = copy),
                      child: Text(
                        runtime.directory.hasAttemptedStaffCopyRetirement(
                              school,
                              copy,
                            )
                            ? 'Check retirement for ${copy.accession}'
                            : 'Review retirement for ${copy.accession}',
                      ),
                    ),
                  ),
                if (school.canReadStaffCirculation && !copy.retired)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(
                      onPressed: () => setState(() {
                        final session = runtime.session;
                        _checkEpoch = (session.generation, session.protectedReadEpoch);
                        _checkedCopy = copy;
                      }),
                      child: Text('Check recorded loan for ${copy.accession}'),
                    ),
                  ),
              ],
              _WorkspacePageStart(
                page: number,
                first: () {
                  _copyPosition = null;
                  first();
                },
                label: 'Refresh copy register',
              ),
              _WorkspacePageEnd(
                page: number,
                empty: page.rows.isEmpty ? 'No copies on this page.' : null,
                onNext: page.next == null ? null : () {
                  final after = page.next!;
                  _copyPosition = (after: after, page: number + 1);
                  next(after);
                },
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Staff book register'),
        Text(
          school.canRetireStaffCatalogCopy
              ? 'Staff book and physical copy records.'
              : 'Read-only book and accession records.',
        ),
        if (selected != null)
          OutlinedButton(
            onPressed: _back,
            child: Text(_showCopies ? 'Back to exact book' : 'Back to books'),
          ),
        if (selected == null) ...[
          Wrap(spacing: 8, children: [
            OutlinedButton(
              onPressed: () => setState(() {
                _showTitleStates = !_showTitleStates;
                _showTitleSearch = false;
              }),
              child: Text('Title state: ${_titleState?.label ?? 'All'}'),
            ),
            OutlinedButton(
              onPressed: () => setState(() {
                _showTitleSearch = !_showTitleSearch;
                _showTitleStates = false;
              }),
              child: Text(_titleSearch == null ? 'Find staff titles' : 'Change title search'),
            ),
          ]),
          if (_showTitleSearch) ...[
            TextField(
              controller: _titleSearchEntry,
              maxLength: 80,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _applyTitleSearch(),
              autocorrect: false,
              enableSuggestions: false,
              autofillHints: null,
              decoration: const InputDecoration(labelText: 'Staff title, author or ISBN'),
            ),
            if (_invalidTitleSearch)
              Semantics(liveRegion: true, child: const Text('Use at most 80 characters without hidden formatting.')),
            Wrap(spacing: 8, children: [
              OutlinedButton(onPressed: _applyTitleSearch, child: const Text('Search staff register')),
              OutlinedButton(onPressed: () {
                _titleSearchEntry.clear();
                _applyTitleSearch();
              }, child: const Text('Clear title search')),
            ]),
          ],
          if (_showTitleStates)
            Wrap(spacing: 8, children: [
              OutlinedButton(onPressed: () => _chooseTitleState(null), child: const Text('All title states')),
              for (final state in StaffCatalogBookState.values)
                OutlinedButton(onPressed: () => _chooseTitleState(state), child: Text('Only ${state.label.toLowerCase()} titles')),
            ]),
        ],
        Expanded(child: content),
      ],
    );
  }
}

class _StaffLibraryInventorySection extends StatefulWidget {
  const _StaffLibraryInventorySection({
    required this.school,
    required this.runtime,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_StaffLibraryInventorySection> createState() =>
      _StaffLibraryInventorySectionState();
}

class _StaffLibraryInventorySectionState
    extends State<_StaffLibraryInventorySection> {
  late final WorkspaceSession _session;
  late final SchoolMembership _school;
  late final WorkspaceRuntime _runtime;
  late final int _account;
  late final int _epoch;
  CancelToken? _pending;
  StaffLibraryInventorySummary? _summary;
  bool _unavailable = false;

  bool get _current =>
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      _school.canReadStaffLibraryCatalog &&
      _session.phase == SessionPhase.signedIn &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _epoch &&
      !_session.protectedReadsSuspended;

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _runtime = widget.runtime;
    _session = _runtime.session;
    _account = _session.generation;
    _epoch = _session.protectedReadEpoch;
    _session.addListener(_onSession);
  }

  void _onSession() {
    if (mounted && !_current) setState(_clear);
  }

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _summary = null;
    _unavailable = false;
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _clear();
    super.dispose();
  }

  Future<void> _check() async {
    if (!_current || _pending != null) return;
    final request = CancelToken();
    setState(() {
      _clear();
      _pending = request;
    });
    StaffLibraryInventorySummary? summary;
    try {
      summary = await _runtime.directory.staffLibraryInventorySummary(
        _school,
        cancel: request,
      );
    } on DirectoryFailure {
      // A missing or uncertain snapshot is not five zero counts.
    }
    if (!mounted || !_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _summary = summary;
      _unavailable = summary == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    final summary = _summary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        OutlinedButton(
          onPressed: _pending == null ? _check : null,
          child: Text(
            _unavailable
                ? 'Check inventory counts again'
                : summary != null
                ? 'Refresh inventory counts'
                : 'Check school library inventory counts',
          ),
        ),
        if (_pending != null)
          Semantics(
            liveRegion: true,
            child: const Text('Checking school library inventory counts…'),
          ),
        if (_unavailable)
          Semantics(
            liveRegion: true,
            child: const Text(
              'Library inventory counts could not be verified.',
            ),
          ),
        if (summary != null) ...[
          Semantics(
            header: true,
            child: const Text('Whole-school library inventory counts'),
          ),
          const Text(
            'Includes all catalogue pages and title states. Active copies are '
            'recorded in inventory, not necessarily available to borrow.',
          ),
          Text('Draft titles: ${summary.draftTitles}'),
          Text('Published titles: ${summary.publishedTitles}'),
          Text('Archived titles: ${summary.archivedTitles}'),
          Text('Active copy records: ${summary.activeCopies}'),
          Text('Retired copies: ${summary.retiredCopies}'),
        ],
        if (summary != null || _pending != null || _unavailable)
          TextButton(
            onPressed: () => setState(_clear),
            child: const Text('Hide inventory counts'),
          ),
      ],
    );
  }
}

class _StaffKnownAccessionSection extends StatefulWidget {
  const _StaffKnownAccessionSection({
    required super.key,
    required this.school,
    required this.runtime,
    required this.book,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffCatalogBook book;

  @override
  State<_StaffKnownAccessionSection> createState() =>
      _StaffKnownAccessionSectionState();
}

class _StaffKnownAccessionSectionState
    extends State<_StaffKnownAccessionSection> {
  late final _school = widget.school;
  late final _runtime = widget.runtime;
  late final _book = widget.book;
  late final _session = _runtime.session;
  late final int _account;
  late final int _epoch;
  final _input = TextEditingController();
  CancelToken? _pending;
  StaffCatalogAccessionStatus? _status;
  bool _open = false;
  bool _invalid = false;
  bool _unavailable = false;

  bool get _current =>
      identical(_school, widget.school) &&
      identical(_runtime, widget.runtime) &&
      identical(_book, widget.book) &&
      _school.canReadStaffLibraryCatalog &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _account &&
      _session.protectedReadEpoch == _epoch;

  @override
  void initState() {
    super.initState();
    _account = _session.generation;
    _epoch = _session.protectedReadEpoch;
    _session.addListener(_onSessionChange);
  }

  void _onSessionChange() {
    if (mounted && !_current) setState(_clear);
  }

  void _clear() {
    _pending?.cancel();
    _pending = null;
    _input.clear();
    _status = null;
    _invalid = false;
    _unavailable = false;
  }

  @override
  void dispose() {
    _session.removeListener(_onSessionChange);
    _clear();
    _input.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (!_current || !_open || _pending != null) return;
    final code = normalizeStaffCatalogAccession(_input.text);
    if (code == null) {
      setState(() {
        _clear();
        _invalid = true;
      });
      return;
    }
    final request = CancelToken();
    FocusScope.of(context).unfocus();
    setState(() {
      _clear();
      _pending = request;
    });
    StaffCatalogAccessionStatus? status;
    try {
      status = await _runtime.directory.checkStaffCatalogAccession(
        _school,
        _book,
        code,
        cancel: request,
      );
    } on DirectoryFailure {
      // No difference between a missing exact copy and uncertain authority.
    }
    if (!mounted || !_current || !identical(_pending, request)) return;
    setState(() {
      _pending = null;
      _status = status;
      _unavailable = status == null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_current) return const SizedBox.shrink();
    if (!_open) {
      return OutlinedButton(
        onPressed: () => setState(() => _open = true),
        child: const Text('Check a known accession in this book'),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        const Text(
          'Use the accession from the physical copy. This checks its '
          'inventory record, not its availability to borrow.',
        ),
        TextField(
          controller: _input,
          enabled: _pending == null,
          decoration: const InputDecoration(labelText: 'Known copy accession'),
          obscureText: true,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          enableInteractiveSelection: false,
          autofillHints: null,
          onChanged: (_) {
            if (_status == null && !_invalid && !_unavailable) return;
            setState(() {
              _status = null;
              _invalid = false;
              _unavailable = false;
            });
          },
        ),
        OutlinedButton(
          onPressed: _pending == null ? _verify : null,
          child: const Text('Verify exact accession record'),
        ),
        Semantics(
          liveRegion: true,
          child: Text(switch ((
            _pending != null,
            _invalid,
            _unavailable,
            _status,
          )) {
            (true, _, _, _) => 'Checking the exact accession record…',
            (_, true, _, _) =>
              'Use up to 40 letters, numbers, dots or hyphens, starting with a letter or number.',
            (_, _, true, _) => 'No exact accession record could be verified.',
            (_, _, _, StaffCatalogAccessionStatus.activeRecord) =>
              'Active inventory record.',
            (_, _, _, StaffCatalogAccessionStatus.permanentlyRetired) =>
              'Retired permanently in the inventory.',
            _ => '',
          }),
        ),
        TextButton(
          onPressed: () => setState(() {
            _clear();
            _open = false;
          }),
          child: const Text('Close accession check'),
        ),
      ],
    );
  }
}

class _StaffCopyRetirementPane extends StatefulWidget {
  const _StaffCopyRetirementPane({
    required this.school,
    required this.runtime,
    required this.book,
    required this.copy,
    required this.back,
    super.key,
  });

  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final StaffCatalogBook book;
  final StaffCatalogCopy copy;
  final VoidCallback back;

  @override
  State<_StaffCopyRetirementPane> createState() =>
      _StaffCopyRetirementPaneState();
}

class _StaffCopyRetirementPaneState extends State<_StaffCopyRetirementPane> {
  late final WorkspaceSession _session;
  late final int _generation;
  late final int _epoch;
  late final SchoolMembership _school;
  late final StaffCatalogCopy _copy;
  late final WorkspaceRuntime _runtime;
  CancelToken? _pending;
  bool _checked = false;
  bool _acknowledged = false;
  bool _unavailable = false;
  bool _refused = false;

  bool get _current =>
      identical(widget.school, _school) &&
      identical(widget.runtime, _runtime) &&
      identical(widget.copy, _copy) &&
      widget.school.canRetireStaffCatalogCopy &&
      _session.phase == SessionPhase.signedIn &&
      !_session.protectedReadsSuspended &&
      _session.generation == _generation &&
      _session.protectedReadEpoch == _epoch;

  bool get _attempted => widget.runtime.directory
      .hasAttemptedStaffCopyRetirement(widget.school, widget.copy);

  @override
  void initState() {
    super.initState();
    _school = widget.school;
    _copy = widget.copy;
    _runtime = widget.runtime;
    _session = _runtime.session;
    _generation = _session.generation;
    _epoch = _session.protectedReadEpoch;
    _session.addListener(_onSession);
  }

  void _onSession() {
    if (!mounted || _current) return;
    _pending?.cancel();
    setState(() {
      _pending = null;
      _checked = false;
      _acknowledged = false;
      _unavailable = false;
      _refused = true;
    });
  }

  @override
  void dispose() {
    _session.removeListener(_onSession);
    _pending?.cancel();
    super.dispose();
  }

  Future<void> _submit({required bool write}) async {
    if (!_current ||
        _refused ||
        _checked ||
        _acknowledged ||
        _pending != null ||
        (write ? _attempted || _unavailable : !_attempted)) {
      return;
    }
    final request = CancelToken();
    setState(() => _pending = request);
    var verified = false;
    var refused = false;
    try {
      final directory = widget.runtime.directory;
      if (write) {
        await directory.retireReviewedStaffCopy(
          widget.school,
          widget.book,
          widget.copy,
          cancel: request,
        );
      } else {
        await directory.verifyRecordedStaffCopyRetirement(
          widget.school,
          widget.book,
          widget.copy,
          cancel: request,
        );
      }
      verified = true;
    } on DirectoryFailure catch (error) {
      refused =
          error.kind == DirectoryFailureKind.signInRequired ||
          error.kind == DirectoryFailureKind.forbidden;
    }
    if (!mounted || !_current || !identical(request, _pending)) return;
    setState(() {
      _pending = null;
      _checked = verified && !write;
      _acknowledged = verified && write;
      _unavailable = !verified;
      _refused = refused;
    });
  }

  @override
  Widget build(BuildContext context) {
    final current = _current && !_refused;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          if (current) ...[
            _Heading('Review physical copy retirement', widget.book.title),
            Text('Accession: ${widget.copy.accession}'),
            const Text(
              'Retirement is permanent for this inventory record. It removes '
              'the copy from active stock and keeps its history. It does not '
              'return a loan, cancel a reservation or confirm physical disposal.',
            ),
          ],
          if (current &&
              _pending == null &&
              !_attempted &&
              !_unavailable &&
              !_checked &&
              !_acknowledged)
            FilledButton(
              onPressed: () => _submit(write: true),
              child: const Text('Confirm permanent retirement'),
            ),
          if (current &&
              _attempted &&
              _pending == null &&
              !_checked &&
              !_acknowledged)
            OutlinedButton(
              onPressed: () => _submit(write: false),
              child: const Text('Check recorded retirement'),
            ),
          Semantics(
            liveRegion: true,
            child: Text(
              !current
                  ? 'The exact retirement could not be verified.'
                  : _pending != null
                  ? 'Checking the exact physical copy…'
                  : _acknowledged
                  ? 'The server confirmed permanent retirement of this copy.'
                  : _checked
                  ? 'This exact copy is currently recorded as retired.'
                  : _unavailable || _attempted
                  ? 'The exact retirement could not be verified.'
                  : '',
            ),
          ),
          OutlinedButton(
            onPressed: widget.back,
            child: Text(
              _pending == null && !_attempted && !_unavailable && current
                  ? 'Cancel retirement review'
                  : 'Back to physical copies',
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewedLibrarySelectedMutation extends StatefulWidget{
  const _ReviewedLibrarySelectedMutation({super.key,required this.school,required this.runtime,required this.lease,
    required this.copy,this.replacement=false,required this.take,required this.forget,required this.close});
  final SchoolMembership school;
  final WorkspaceRuntime runtime;
  final AccessLease lease;
  final bool copy,replacement;
  final StaffCatalogBook? Function() take;
  final VoidCallback forget,close;
  @override
  State<_ReviewedLibrarySelectedMutation> createState()=>_ReviewedLibrarySelectedMutationState();
}

class _ReviewedLibrarySelectedMutationState extends State<_ReviewedLibrarySelectedMutation>{
  late final _school=widget.school;
  late final _runtime=widget.runtime;
  late final _session=_runtime.session;
  late final _lease=widget.lease;
  late final _copy=widget.copy;
  late final _replacement=widget.replacement;
  final _replacementTitle=TextEditingController(),_replacementAuthor=TextEditingController(),_replacementIsbn=TextEditingController();
  ReviewedLibraryDraftReplacement? _replacementReview;
  bool _explicitNullIsbn=false;
  final _life=CancelToken();
  final _accession=TextEditingController();
  StaffCatalogBook? _book;
  ReviewedLibraryCopyCreation? _copyReview;
  ReviewedLibraryTitleWithdrawal? _withdrawReview;
  CancelToken? _pending;
  Timer? _expiry;
  VoidCallback? _unregister;
  bool _retired=false,_loading=true,_confirmed=false,_attempted=false,_invalid=false,_uncertain=false;
  String? _status;

  bool get _current=>mounted&&!_retired&&!_life.isCancelled&&identical(widget.school,_school)&&
    identical(widget.runtime,_runtime)&&identical(widget.lease,_lease)&&widget.copy==_copy&&widget.replacement==_replacement&&
    _session.isCurrentBearer(_lease)&&_school.permissions.contains('library.manage');
  bool _owns(CancelToken request)=>_current&&identical(_pending,request)&&!request.isCancelled;

  @override
  void initState(){
    super.initState();
    _book=widget.take();
    _session.addListener(_changed);
    WidgetsBinding.instance.addPostFrameCallback((_)=>_open());
  }

  void _retire(){
    if(_retired)return;
    _retired=true;
    _expiry?.cancel();_expiry=null;_unregister?.call();_unregister=null;
    _life.cancel();_pending?.cancel();_pending=null;
    _copyReview?.forget();_copyReview=null;_withdrawReview?.forget();_withdrawReview=null;
    _replacementReview?.forget();_replacementReview=null;_clearReplacement();
    _book=null;_status=null;_accession.clear();_confirmed=false;_invalid=false;_uncertain=false;
    widget.forget();
  }

  void _clearReplacement(){_replacementTitle.clear();_replacementAuthor.clear();_replacementIsbn.clear();_explicitNullIsbn=false;}
  void _changed(){if(mounted&&!_retired&&!_current)setState(_retire);}
  @override
  void didUpdateWidget(covariant _ReviewedLibrarySelectedMutation oldWidget){
    super.didUpdateWidget(oldWidget);
    if(!_current){_retire();}
  }
  @override
  void dispose(){
    _session.removeListener(_changed);_retire();_accession.dispose();
    _replacementTitle.dispose();_replacementAuthor.dispose();_replacementIsbn.dispose();super.dispose();
  }

  void _close(){
    if(!mounted)return;
    _retire();widget.close();
  }

  Future<void> _open()async{
    final book=_book;
    if(!_current||book==null){
      if(mounted)setState(_retire);
      return;
    }
    try{
      _unregister=_session.registerAccessCleanup(_lease,(){
        if(mounted&&!_retired)setState(_retire);
      });
      _expiry=Timer.periodic(const Duration(milliseconds:250),(_)=>_changed());
      if(_replacement){
        await _runtime.directory.verifyLibraryDraftReplacementAccess(_school,book,_lease,cancel:_life);
      }else if(_copy){
        await _runtime.directory.verifyLibraryCopyCreationAccess(_school,book,_lease,cancel:_life);
      }else{
        final review=await _runtime.directory.reviewLibraryTitleWithdrawal(_school,book,_lease,cancel:_life);
        if(!_current){review.forget();return;}
        _withdrawReview=review;
      }
      if(!_current)return;
      setState(()=>_loading=false);
    }catch(_){
      if(mounted&&!_retired)setState(_retire);
    }
  }

  Future<void> _prepareCopy()async{
    final book=_book;
    if(!_current||!_copy||_pending!=null||_attempted||_copyReview!=null||book==null)return;
    final raw=_accession.text;
    if(reviewLibraryCopyAccession(raw)==null){setState(()=>_invalid=true);return;}
    FocusScope.of(context).unfocus();
    final request=CancelToken();
    setState((){_pending=request;_accession.clear();_invalid=false;});
    try{
      final review=await _runtime.directory.reviewLibraryCopyCreation(_school,book,raw,cancel:request);
      if(!_owns(request)){review.forget();return;}
      setState((){_copyReview=review;_pending=null;});
    }catch(_){
      if(_owns(request))setState(_retire);
    }
  }


  Future<void> _prepareReplacement()async{
    final book=_book;
    if(!_current||!_replacement||_pending!=null||_attempted||_replacementReview!=null||book==null)return;
    final title=_replacementTitle.text,author=_replacementAuthor.text,isbn=_replacementIsbn.text,explicit=_explicitNullIsbn;
    if(reviewLibraryDraftReplacementText(title,author,isbn,explicitNullIsbn:explicit)==null){
      setState(()=>_invalid=true);return;
    }
    FocusScope.of(context).unfocus();
    final request=CancelToken();
    setState((){_pending=request;_clearReplacement();_invalid=false;});
    try{
      final review=await _runtime.directory.reviewLibraryDraftReplacement(_school,book,_lease,title,author,isbn,
        explicitNullIsbn:explicit,cancel:request);
      if(!_owns(request)){review.forget();return;}
      setState((){_replacementReview=review;_pending=null;});
    }catch(_){
      if(_owns(request))setState(_retire);
    }
  }

  Widget _replacementView(){
    final review=_replacementReview,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:busy?null:_close,child:const Text('Return to library register')),
      const _Heading('Replace one empty private draft','Catalogue metadata only'),
      const Text('The exact original will be archived and a new private draft created. All recorded children must be absent. No publication, loans, reservations or physical availability is changed.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact draft replacement'),
      if(!busy&&!_attempted&&review==null)...[
        Text('Original: ${_book?.title??''}'),
        if(_book?.author case final author?)Text('Author: $author'),
        if(_book?.isbn case final isbn?)Text('ISBN: $isbn'),
        TextField(controller:_replacementTitle,maxLength:180,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'Corrected title')),
        TextField(controller:_replacementAuthor,maxLength:160,autocorrect:false,enableSuggestions:false,decoration:const InputDecoration(labelText:'Corrected author (optional)')),
        CheckboxListTile(value:_explicitNullIsbn,onChanged:(value){
          if(_current)setState((){_explicitNullIsbn=value==true;if(_explicitNullIsbn)_replacementIsbn.clear();});
        },title:const Text('Explicitly create replacement without ISBN')),
        if(!_explicitNullIsbn)TextField(controller:_replacementIsbn,maxLength:24,autocorrect:false,enableSuggestions:false,
          decoration:const InputDecoration(labelText:'Different valid ISBN')),
        const Text('An existing non-null ISBN cannot be reused. No uniqueness or availability is claimed before recording.'),
        if(_invalid)const Text('Enter valid corrected metadata and explicitly choose whether the replacement has an ISBN.'),
        FilledButton(onPressed:_prepareReplacement,child:const Text('Review exact draft replacement')),
      ],
      if(!busy&&!_attempted&&review!=null)...[
        Text('Archive original: ${review.originalTitle}'),
        Text('Original author: ${review.originalAuthor??'None'}'),
        Text('Original ISBN: ${review.originalIsbn??'None'}'),
        Text('New private draft: ${review.title}'),
        Text('New author: ${review.author??'None'}'),
        Text('New ISBN: ${review.isbn??'Explicitly none'}'),
        CheckboxListTile(value:_confirmed,onChanged:(value){if(_current)setState(()=>_confirmed=value==true);},
          title:const Text('I confirm this exact draft replacement once.')),
        FilledButton(onPressed:_confirmed&&_canConfirm?()=>_finish(check:false):null,
          child:const Text('Confirm exact draft replacement')),
      ],
      if(!busy&&_status!=null)Semantics(liveRegion:true,child:Text(_status!)),
      if(!busy&&_uncertain&&_mayCheck)
        OutlinedButton(onPressed:()=>_finish(check:true),child:const Text('Check both exact known draft records only')),
    ]);
  }

  bool get _mayCheck=>_replacement?_replacementReview?.mayCheck==true:_copy?_copyReview?.mayCheck==true:_withdrawReview?.mayCheck==true;
  bool get _canConfirm=>_replacement?(_replacementReview!=null&&_runtime.directory.canConfirmLibraryDraftReplacement(_school,_replacementReview!)):_copy?(_copyReview!=null&&_runtime.directory.canConfirmLibraryCopyCreation(_school,_copyReview!)):
    (_withdrawReview!=null&&_runtime.directory.canConfirmLibraryTitleWithdrawal(_school,_withdrawReview!));

  Future<void> _finish({required bool check})async{
    if(!_current||_pending!=null|| (check?(!_uncertain||!_mayCheck):(_attempted||!_confirmed||!_canConfirm))){
      return;
    }
    final request=CancelToken();
    setState((){_pending=request;_confirmed=false;_attempted=true;_accession.clear();});
    String message;
    bool uncertain;
    if(_replacement){
      final review=_replacementReview!;
      final result=check?await _runtime.directory.checkLibraryDraftReplacement(_school,review,cancel:request):
        await _runtime.directory.confirmLibraryDraftReplacement(_school,review,confirmed:true,cancel:request);
      uncertain=result==LibraryDraftReplacementOutcome.uncertain;
      message=switch(result){
        LibraryDraftReplacementOutcome.recorded=>'Exact original archived and replacement draft confirmed by receipt and read-back.',
        LibraryDraftReplacementOutcome.observed=>'Matching exact original and replacement records observed. This does not prove which request changed them.',
        LibraryDraftReplacementOutcome.notSent=>'No replacement request was sent from this review.',
        LibraryDraftReplacementOutcome.uncertain=>'Draft replacement could not be confirmed. Do not resend or search for a replacement.',
      };
    }else if(_copy){
      final review=_copyReview!;
      final result=check?await _runtime.directory.checkLibraryCopyCreation(_school,review,cancel:request):
        await _runtime.directory.confirmLibraryCopyCreation(_school,review,confirmed:true,cancel:request);
      uncertain=result==LibraryCopyCreationOutcome.uncertain;
      message=switch(result){
        LibraryCopyCreationOutcome.recorded=>'Exact active copy record confirmed by private receipt and read-back.',
        LibraryCopyCreationOutcome.observed=>'Matching accession record observed by an exact authorized check. This does not prove which request created it.',
        LibraryCopyCreationOutcome.notSent=>'No copy creation request was sent from this review.',
        LibraryCopyCreationOutcome.uncertain=>'Copy creation could not be confirmed. Do not resend.',
      };
    }else{
      final review=_withdrawReview!;
      final result=check?await _runtime.directory.checkLibraryTitleWithdrawal(_school,review,cancel:request):
        await _runtime.directory.confirmLibraryTitleWithdrawal(_school,review,confirmed:true,cancel:request);
      uncertain=result==LibraryTitleWithdrawalOutcome.uncertain;
      message=switch(result){
        LibraryTitleWithdrawalOutcome.recorded=>'Exact title withdrawn to private draft and matching revision verified.',
        LibraryTitleWithdrawalOutcome.observed=>'Matching private draft revision observed. This does not prove which request changed it.',
        LibraryTitleWithdrawalOutcome.notSent=>'No withdrawal request was sent from this review.',
        LibraryTitleWithdrawalOutcome.uncertain=>'Title withdrawal could not be confirmed. Do not resend.',
      };
    }
    if(!_owns(request))return;
    setState((){
      _pending=null;_uncertain=uncertain;_status=message;
      if(!uncertain||!_mayCheck){
        _copyReview?.forget();_copyReview=null;_withdrawReview?.forget();_withdrawReview=null;
        _replacementReview?.forget();_replacementReview=null;_book=null;
      }
    });
  }

  @override
  Widget build(BuildContext context){
    if(!_current){_retire();}
    if(_retired){
      return _Notice('Library review unavailable','Current access changed or the exact record could not be verified. A dispatched action may have been recorded. Nothing will be resent.',
        actions:[('Return to library register',_close)]);
    }
    if(_loading)return const _Busy();
    if(_replacement)return _replacementView();
    final cr=_copyReview,wr=_withdrawReview,busy=_pending!=null;
    return ListView(padding:const EdgeInsets.all(16),children:[
      OutlinedButton(onPressed:busy?null:_close,child:const Text('Return to library register')),
      _Heading(_copy?'Create one recorded copy':'Withdraw one published title','Catalogue metadata only'),
      const Text('This does not change loans, reservations, borrowers, or establish physical possession or availability.'),
      if(busy)const LinearProgressIndicator(semanticsLabel:'Checking exact library review'),
      if(!busy&&!_attempted&&_copy&&cr==null)...[
        Text(_book!.title),
        TextField(controller:_accession,maxLength:40,decoration:const InputDecoration(labelText:'New accession code'),
          onChanged:(_){if(!_current&&!_retired){setState(_retire);}}),
        if(_invalid)const Text('Enter a valid accession code.'),
        FilledButton(onPressed:_prepareCopy,child:const Text('Review exact copy record')),
      ],
      if(!busy&&!_attempted&&((cr!=null&&_copy)||(wr!=null&&!_copy)))...[
        if(cr!=null)...[
          Text('Selected title: ${cr.title}'),
          Text('Accession: ${cr.accession}'),
          const Text('Initial record status: Active. Not a statement of physical availability.'),
        ],
        if(wr!=null)...[
          Text('Selected title: ${wr.title}'),
          if(wr.author case final author?)Text('Author: $author'),
          if(wr.isbn case final isbn?)Text('ISBN: $isbn'),
          Text('Expected revision: ${wr.expectedRevision}'),
          const Text('Published → Private draft. Not archive or copy retirement.'),
        ],
        CheckboxListTile(value:_confirmed,onChanged:(value){if(_current)setState(()=>_confirmed=value==true);},
          title:Text(_copy?'I confirm creating this exact copy record once.':'I confirm withdrawing this exact title once.')),
        FilledButton(onPressed:_confirmed&&_canConfirm?()=>_finish(check:false):null,
          child:Text(_copy?'Create reviewed copy record':'Confirm exact title withdrawal')),
      ],
      if(!busy&&_status!=null)
        Semantics(liveRegion:true,child:Text(_status!)),
      if(!busy&&_uncertain&&_mayCheck)
        OutlinedButton(onPressed:()=>_finish(check:true),
          child:Text(_copy?'Check exact known copy record only':'Check exact title revision only')),
    ]);
  }
}
